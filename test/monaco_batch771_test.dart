// 1:1 replay of base/browser/ui/tree/objectTree.ts (326 lines) against truth
// produced by tool/ts2dart/_batch771_truth.cjs (real TS + fake DOM / tree /
// model / renderer / services). Each case starts from a fresh _State; numbers
// are normalized with `toDouble()` recursively so JS numbers compare equal to
// Dart ints/doubles.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/tree/object_tree.dart'
    as target;
import 'package:semi_design_flutter/src/monaco/base/browser/ui/tree/tree.dart'
    show ITreeNode, ITreeSorter;

final Map<String, Object?> _truth =
    (jsonDecode(File('tool/ts2dart/batch771_truth.json').readAsStringSync())
            as Map)
        .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) =>
          MapEntry<String, Object?>(key.toString(), _norm(v)),
    );
  }
  return value;
}

Object? _desc(Object? value) {
  if (value == null) return null;
  if (value is String || value is num || value is bool) return value;
  if (value is List) return value.map(_desc).toList();
  final Object? id = (value as dynamic).id;
  if (id is String) return id;
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) =>
          MapEntry<String, Object?>(key.toString(), _desc(v)),
    );
  }
  return value.toString();
}

List<Object?>? _keys(Map<String, Object?>? map) {
  if (map == null) return null;
  final List<String> keys = map.keys.toList()..sort();
  return keys;
}

// ---------------------------------------------------------------------------
// Recorded fakes.
// ---------------------------------------------------------------------------
class _State {
  final List<Object?> journal = <Object?>[];
  int _counter = 0;
  final Map<String, Object?> listIndex = <String, Object?>{};
  final Map<String, Object?> renderCount = <String, Object?>{};
  final Map<String, Object?> has = <String, Object?>{};
  final Map<String, ITreeNode<target.ICompressedTreeNode<Object?>, Object?>>
      compressed = <String,
          ITreeNode<target.ICompressedTreeNode<Object?>, Object?>>{};
  bool compressionEnabled = true;
  _FakeBase? lastBase;

  String nextId(String prefix) {
    _counter++;
    return '$prefix:$_counter';
  }
}

class _Token {
  _Token(this.id);

  final String id;
}

class _Label {
  _Label(this.text);

  final String text;

  @override
  String toString() => text;
}

class _FakeView implements target.ObjectTreeViewLike {
  _FakeView(this._state);

  final _State _state;

  @override
  void rerender() => _state.journal.add(<Object?>['viewRerender']);

  @override
  void updateElementHeight(int index, num? height) =>
      _state.journal.add(<Object?>['viewUpdateHeight', index, height]);
}

class _FakeBase implements target.ObjectTreeBaseLike {
  _FakeBase(
    this._state,
    this.user,
    this.container,
    this.delegate,
    this.renderers,
    this.options,
    this._createModel,
  ) {
    _state.lastBase = this;
    _state.journal.add(<Object?>[
      'abstractCtor', user, _desc(container), _keys(options),
    ]);
    model = _createModel(user, options);
    _view = _FakeView(_state);
  }

  final _State _state;
  final target.ObjectTreeModelCreate _createModel;
  late final _FakeView _view;

  @override
  final String user;
  @override
  final Object container;
  @override
  final Object delegate;
  @override
  final List<Object> renderers;
  @override
  final Map<String, Object?> options;
  @override
  dynamic model;
  @override
  target.ObjectTreeViewLike get view => _view;

  @override
  void updateOptions(Map<String, Object?> optionsUpdate) {
    _state.journal
        .add(<Object?>['abstractUpdateOptions', _keys(optionsUpdate)]);
  }
}

class _FakeObjectTreeModel implements target.ObjectTreeModelLike {
  _FakeObjectTreeModel(this._state, this.user, Map<String, Object?>? options) {
    id = _state.nextId('objModel');
    _state.journal
        .add(<Object?>['objectModelCtor', user, _keys(options)]);
  }

  final _State _state;
  final String user;
  late final String id;

  @override
  dynamic get onDidChangeCollapseState => _Token('collapseEvent');

  @override
  void setChildren(
    Object? element,
    Iterable<Object?> children, [
    Map<String, Object?>? options,
  ]) {
    _state.journal.add(<Object?>[
      'modelSetChildren',
      _desc(element),
      children.map(_desc).toList(),
      _keys(options),
    ]);
  }

  @override
  void rerender(Object? element) =>
      _state.journal.add(<Object?>['modelRerender', _desc(element)]);

  @override
  int getListIndex(Object? element) {
    final String key = '${_desc(element)}';
    _state.journal.add(<Object?>['modelGetListIndex', key]);
    return _state.listIndex.containsKey(key) ? _state.listIndex[key] as int : -1;
  }

  @override
  int getListRenderCount(Object? element) {
    final String key = '${_desc(element)}';
    _state.journal.add(<Object?>['modelGetListRenderCount', key]);
    return _state.renderCount.containsKey(key)
        ? _state.renderCount[key] as int
        : 0;
  }

  @override
  void resort(Object? element, [bool recursive = true]) =>
      _state.journal.add(<Object?>['modelResort', _desc(element), recursive]);

  @override
  bool has(Object? element) {
    final String key = '${_desc(element)}';
    final bool result = _state.has[key] == true;
    _state.journal.add(<Object?>['modelHas', key, result]);
    return result;
  }
}

class _FakeCompressibleObjectTreeModel extends _FakeObjectTreeModel
    implements target.CompressibleObjectTreeModelLike {
  _FakeCompressibleObjectTreeModel(
    _State state,
    String user,
    Map<String, Object?>? options,
  ) : super(state, user, options) {
    state.journal.add(<Object?>['compressibleModelCtor', user]);
  }

  @override
  void setCompressionEnabled(bool value) =>
      _state.journal.add(<Object?>['setCompressionEnabled', value]);

  @override
  bool isCompressionEnabled() {
    _state.journal
        .add(<Object?>['isCompressionEnabled', _state.compressionEnabled]);
    return _state.compressionEnabled;
  }

  @override
  ITreeNode<target.ICompressedTreeNode<Object?>, Object?>
      getCompressedTreeNode([Object? element]) {
    final String key = '${_desc(element)}';
    _state.journal.add(<Object?>['getCompressedTreeNode', key]);
    return _state.compressed[key] ??
        _FakeCompressedNode('cnode:none', <Object?>[]);
  }
}

class _FakeTreeNode implements ITreeNode<Object?, Object?> {
  _FakeTreeNode(this.id, [this.element]);

  final String id;
  @override
  final Object? element;
  @override
  List<ITreeNode<Object?, Object?>> get children =>
      <ITreeNode<Object?, Object?>>[];
  @override
  int get depth => 0;
  @override
  int get visibleChildrenCount => 0;
  @override
  int get visibleChildIndex => 0;
  @override
  int get collapsible => 1;
  @override
  bool get collapsed => false;
}

class _FakeCompressedData implements target.ICompressedTreeNode<Object?> {
  _FakeCompressedData(this.elements, this.incompressible);

  @override
  final List<Object?> elements;
  @override
  final bool incompressible;
}

class _FakeCompressedNode
    implements ITreeNode<target.ICompressedTreeNode<Object?>, Object?> {
  _FakeCompressedNode(this.id, List<Object?> elements,
      [bool incompressible = false])
      : _element = _FakeCompressedData(elements, incompressible);

  final String id;
  final _FakeCompressedData _element;

  @override
  target.ICompressedTreeNode<Object?> get element => _element;
  @override
  List<ITreeNode<target.ICompressedTreeNode<Object?>, Object?>>
      get children =>
          <ITreeNode<target.ICompressedTreeNode<Object?>, Object?>>[];
  @override
  int get depth => 0;
  @override
  int get visibleChildrenCount => 0;
  @override
  int get visibleChildIndex => 0;
  @override
  int get collapsible => 1;
  @override
  bool get collapsed => false;
}

class _FakeWrappedRenderer
    implements
        target.CompressibleTreeRenderer<Object?, Object?, Object?> {
  _FakeWrappedRenderer(
    this._state, {
    String? templateId,
    bool? twistie,
    this.compressed = false,
    this.disposeCompressed = false,
    bool twistieEvent = false,
  })  : _twistie = twistie,
        templateId = templateId ?? 'tpl:${_state.nextId('renderer')}' {
    if (twistieEvent) onDidChangeTwistieState = _Token('twistieEvent');
  }

  final _State _state;
  final bool? _twistie;
  final bool compressed;
  final bool disposeCompressed;

  @override
  final String templateId;
  @override
  dynamic onDidChangeTwistieState;

  @override
  Object renderTemplate(Object container) {
    _state.journal
        .add(<Object?>['wrappedRenderTemplate', _desc(container)]);
    return 'data:${_state.nextId('data')}';
  }

  @override
  void renderElement(
    ITreeNode<Object?, Object?> node,
    int index,
    Object? templateData, [
    Object? details,
  ]) {
    _state.journal.add(<Object?>[
      'wrappedRenderElement', _desc(node), index, _desc(templateData),
    ]);
  }

  @override
  void renderCompressedElements(
    ITreeNode<target.ICompressedTreeNode<Object?>, Object?> node,
    int index,
    Object? templateData, [
    Object? details,
  ]) {
    _state.journal.add(<Object?>[
      'wrappedRenderCompressed', _desc(node), index, _desc(templateData),
    ]);
  }

  @override
  void disposeElement(
    ITreeNode<Object?, Object?> node,
    int index,
    Object? templateData, [
    Object? details,
  ]) {
    _state.journal.add(<Object?>[
      'wrappedDisposeElement', _desc(node), index, _desc(templateData),
    ]);
  }

  @override
  void disposeCompressedElements(
    ITreeNode<target.ICompressedTreeNode<Object?>, Object?> node,
    int index,
    Object? templateData, [
    Object? details,
  ]) {
    _state.journal.add(<Object?>[
      'wrappedDisposeCompressed', _desc(node), index, _desc(templateData),
    ]);
  }

  @override
  void disposeTemplate(Object? templateData) {
    _state.journal
        .add(<Object?>['wrappedDisposeTemplate', _desc(templateData)]);
  }

  @override
  bool renderTwistie(Object? element, Object twistieElement) {
    // Mirrors the TS optional method: absent => false, with no journal entry.
    if (_twistie == null) return false;
    _state.journal.add(<Object?>[
      'wrappedRenderTwistie', _desc(element), _desc(twistieElement),
    ]);
    return _twistie;
  }
}

class _FakeProvider implements target.CompressedTreeNodeProvider<Object?, Object?> {
  _FakeProvider(this._state);

  final _State _state;

  @override
  ITreeNode<target.ICompressedTreeNode<Object?>, Object?>
      getCompressedTreeNode(Object? location) {
    _state.journal
        .add(<Object?>['providerGetCompressedTreeNode', _desc(location)]);
    final String key = '${_desc(location)}';
    return _state.compressed[key] ??
        _FakeCompressedNode('cnode:none', <Object?>[]);
  }
}

class _SilentProvider
    implements target.CompressedTreeNodeProvider<Object?, Object?> {
  _SilentProvider(this.node);

  final ITreeNode<target.ICompressedTreeNode<Object?>, Object?> node;

  @override
  ITreeNode<target.ICompressedTreeNode<Object?>, Object?>
      getCompressedTreeNode(Object? location) => node;
}

class _FakeSticky
    extends target.CompressibleStickyScrollDelegate<Object?, Object?> {
  _FakeSticky(
    target.CompressibleObjectTreeModelLike Function() modelProvider,
    this._state,
    this.sticky, {
    this.journalGet = true,
  }) : super(modelProvider);

  final _State _state;
  final ITreeNode<target.ICompressedTreeNode<Object?>, Object?>? sticky;
  final bool journalGet;

  @override
  ITreeNode<target.ICompressedTreeNode<Object?>, Object?>? getCompressedNode(
      ITreeNode<Object?, Object?> node) {
    if (journalGet) {
      _state.journal
          .add(<Object?>['stickyGetCompressedNode', _desc(node)]);
    }
    if (sticky != null) return sticky;
    return super.getCompressedNode(node);
  }
}

class _FakeKeyboardProvider
    implements target.CompressibleKeyboardNavigationLabelProvider<Object?> {
  _FakeKeyboardProvider(this._state);

  final _State _state;

  @override
  Object getKeyboardNavigationLabel(Object? element) {
    _state.journal.add(<Object?>['wrappedGetLabel', _desc(element)]);
    return _Label('label:${_desc(element)}');
  }

  @override
  Object getCompressedNodeKeyboardNavigationLabel(List<Object?> elements) {
    _state.journal.add(<Object?>[
      'wrappedGetCompressedLabel', elements.map(_desc).toList(),
    ]);
    return _Label('clabel:${elements.map(_desc).join('/')}');
  }
}

// ---------------------------------------------------------------------------
// Case helpers.
// ---------------------------------------------------------------------------
void _install(_State state) {
  target.objectTreeEnvironment = target.ObjectTreeEnvironment(
    createBase: (
      String user,
      Object container,
      Object delegate,
      List<Object> renderers,
      Map<String, Object?> options,
      target.ObjectTreeModelCreate createModel,
    ) =>
        _FakeBase(
            state, user, container, delegate, renderers, options, createModel),
    createObjectTreeModel: (String user, Map<String, Object?> options) =>
        _FakeObjectTreeModel(state, user, options),
    createCompressibleObjectTreeModel:
        (String user, Map<String, Object?> options) =>
            _FakeCompressibleObjectTreeModel(state, user, options),
  );
}

target.ObjectTree<Object?, Object?> _makeObjectTree(
  _State state, [
  Map<String, Object?>? sorterOption,
]) {
  final Object container = 'container:${state.nextId('c')}';
  final Object delegate = _Token(state.nextId('d'));
  final List<Object> renderers = <Object>[
    _FakeWrappedRenderer(state),
  ];
  return target.ObjectTree<Object?, Object?>(
    'user:1',
    container,
    delegate,
    renderers,
    sorterOption == null
        ? null
        : target.ObjectTreeOptions<Object?, Object?>(
            sorter: _FakeSorter(),
          ),
  );
}

class _FakeSorter implements ITreeSorter<Object?> {
  @override
  int compare(Object? a, Object? other) => 0;
}

target.CompressibleObjectTree<Object?, Object?> _makeCompressibleTree(
  _State state, {
  bool? compressionEnabled,
  target.CompressibleKeyboardNavigationLabelProvider<Object?>? keyboard,
}) {
  final Object container = 'container:${state.nextId('c')}';
  final Object delegate = _Token(state.nextId('d'));
  final List<Object> renderers = <Object>[
    _FakeWrappedRenderer(state),
  ];
  return target.CompressibleObjectTree<Object?, Object?>(
    'user:2',
    container,
    delegate,
    renderers,
    target.CompressibleObjectTreeOptions<Object?, Object?>(
      compressionEnabled: compressionEnabled,
      keyboardNavigationLabelProvider: keyboard,
    ),
  );
}

target.CompressibleRenderer<Object?, Object?, Object?> _makeRenderer(
  _State state,
  target.CompressibleTreeRenderer<Object?, Object?, Object?> wrapped, {
  ITreeNode<target.ICompressedTreeNode<Object?>, Object?>? sticky,
}) {
  final target.CompressedTreeNodeProvider<Object?, Object?> Function()
      providerFactory = () {
    state.journal.add(<Object?>['providerFn']);
    return _FakeProvider(state);
  };
  final target.CompressibleStickyScrollDelegate<Object?, Object?> stickyDelegate =
      _FakeSticky(() => throw StateError('no model'), state, sticky);
  return target.CompressibleRenderer<Object?, Object?, Object?>(
    providerFactory,
    stickyDelegate,
    wrapped,
  );
}

target.ICompressedTreeNode<Object?> _compressed(
  String id,
  List<Object?> elements, [
  bool incompressible = false,
]) =>
    _FakeCompressedData(elements, incompressible);

target.StickyScrollNode<Object?, Object?> _stickyNode(
  _State state,
  String id, {
  String? element,
  int startIndex = 0,
  int endIndex = 1,
  num position = 0,
  num height = 10,
  bool sourceNodeEnd = false,
  bool sourceNodePartiallyVisible = false,
  bool hasExplicitHeight = true,
}) {
  return target.StickyScrollNode<Object?, Object?>(
    node: _FakeTreeNode('node:$id', element ?? id),
    startIndex: startIndex,
    endIndex: endIndex,
    position: position,
    height: height,
    sourceNodeEnd: sourceNodeEnd,
    sourceNodePartiallyVisible: sourceNodePartiallyVisible,
    hasExplicitHeight: hasExplicitHeight,
  );
}

Map<String, Object?> _descTemplate(
  target.CompressibleTemplateData<Object?, Object?, Object?> template,
) =>
    <String, Object?>{
  'compressedTreeNode': template.compressedTreeNode == null
      ? null
      : _desc(template.compressedTreeNode),
  'data': _desc(template.data),
};

Map<String, Object?> _descSticky(
  target.StickyScrollNode<Object?, Object?> sticky,
  target.CompressibleStickyScrollDelegate<Object?, Object?> delegate,
) {
  final ITreeNode<target.ICompressedTreeNode<Object?>, Object?>? cn =
      delegate.getCompressedNode(sticky.node);
  return <String, Object?>{
    'node': _desc(sticky.node),
    'startIndex': sticky.startIndex,
    'endIndex': sticky.endIndex,
    'position': sticky.position,
    'height': sticky.height,
    'sourceNodeEnd': sticky.sourceNodeEnd,
    'sourceNodePartiallyVisible': sticky.sourceNodePartiallyVisible,
    'hasExplicitHeight': sticky.hasExplicitHeight,
    // The truth generator's recursive `norm` collapses id-bearing objects to
    // their id string, so the compressed node is described by its id only.
    'compressed': cn == null ? null : _desc(cn),
  };
}

Future<Map<String, Object?>> _runCase(String name, _State state) async {
  Object? result;

  switch (name) {
    // ---- ObjectTree -------------------------------------------------------
    case 'objectTree_ctor':
      final target.ObjectTree<Object?, Object?> tree = _makeObjectTree(
        state,
        <String, Object?>{'sorter': _Token('sorter:1')},
      );
      result = <String, Object?>{
        'user': tree.user,
        'model': _desc(tree.model),
        'collapse': _desc(tree.onDidChangeCollapseState),
        'options': _keys(state.lastBase!.options),
      };
      break;

    case 'objectTree_setChildren_default':
      _makeObjectTree(state).setChildren(null);
      result = <String, Object?>{};
      break;

    case 'objectTree_setChildren_explicit':
      _makeObjectTree(state).setChildren(
        'root',
        <Object?>['a', 'b'],
        target.ObjectTreeSetChildrenOptions<Object?>(diffDepth: 2),
      );
      result = <String, Object?>{};
      break;

    case 'objectTree_rerender_all':
      _makeObjectTree(state).rerender();
      result = <String, Object?>{};
      break;

    case 'objectTree_rerender_element':
      _makeObjectTree(state).rerender('el:1');
      result = <String, Object?>{};
      break;

    case 'objectTree_updateElementHeight_missing':
      _makeObjectTree(state).updateElementHeight('el:1', 42);
      result = <String, Object?>{};
      break;

    case 'objectTree_updateElementHeight_found':
      final target.ObjectTree<Object?, Object?> tree = _makeObjectTree(state);
      state.listIndex['el:1'] = 3;
      tree.updateElementHeight('el:1', 42);
      result = <String, Object?>{};
      break;

    case 'objectTree_getListRenderCount':
      final target.ObjectTree<Object?, Object?> tree = _makeObjectTree(state);
      state.renderCount['el:1'] = 7;
      result = <String, Object?>{'count': tree.getListRenderCount('el:1')};
      break;

    case 'objectTree_resort_default':
      _makeObjectTree(state).resort(null);
      result = <String, Object?>{};
      break;

    case 'objectTree_resort_nonrecursive':
      _makeObjectTree(state).resort('root', false);
      result = <String, Object?>{};
      break;

    case 'objectTree_hasElement_true':
      final target.ObjectTree<Object?, Object?> tree = _makeObjectTree(state);
      state.has['a'] = true;
      result = <String, Object?>{'has': tree.hasElement('a')};
      break;

    case 'objectTree_hasElement_false':
      result = <String, Object?>{
        'has': _makeObjectTree(state).hasElement('missing'),
      };
      break;

    // ---- CompressibleRenderer ---------------------------------------------
    case 'renderer_templateId_and_twistie_event':
      final target.CompressibleRenderer<Object?, Object?, Object?> renderer =
          _makeRenderer(state, _FakeWrappedRenderer(state, twistieEvent: true));
      result = <String, Object?>{
        'templateId': renderer.templateId,
        'event': _desc(renderer.onDidChangeTwistieState),
        'hasEvent': renderer.onDidChangeTwistieState != null,
      };
      break;

    case 'renderer_renderTemplate':
      final target.CompressibleRenderer<Object?, Object?, Object?> renderer =
          _makeRenderer(state, _FakeWrappedRenderer(state));
      result = <String, Object?>{
        'td': _descTemplate(renderer.renderTemplate('container:r')),
      };
      break;

    case 'renderer_renderElement_single':
      state.compressed['a'] = _FakeCompressedNode('cnode:a', <Object?>['a']);
      final target.CompressibleRenderer<Object?, Object?, Object?> renderer =
          _makeRenderer(state, _FakeWrappedRenderer(state));
      final target.CompressibleTemplateData<Object?, Object?, Object?> td =
          renderer.renderTemplate('container:r');
      renderer.renderElement(_FakeTreeNode('node:a', 'a'), 2, td,
          <String, Object?>{'detail': 1});
      result = <String, Object?>{'td': _descTemplate(td)};
      break;

    case 'renderer_renderElement_compressed':
      state.compressed['a'] =
          _FakeCompressedNode('cnode:ab', <Object?>['a', 'b']);
      final target.CompressibleRenderer<Object?, Object?, Object?> renderer =
          _makeRenderer(
        state,
        _FakeWrappedRenderer(state, compressed: true, disposeCompressed: true),
      );
      final target.CompressibleTemplateData<Object?, Object?, Object?> td =
          renderer.renderTemplate('container:r');
      renderer.renderElement(_FakeTreeNode('node:a', 'a'), 4, td, null);
      result = <String, Object?>{'td': _descTemplate(td)};
      break;

    case 'renderer_renderElement_sticky':
      final target.CompressibleRenderer<Object?, Object?, Object?> renderer =
          _makeRenderer(
        state,
        _FakeWrappedRenderer(state, compressed: true),
        sticky: _FakeCompressedNode('cnode:sticky', <Object?>['s1', 's2']),
      );
      final target.CompressibleTemplateData<Object?, Object?, Object?> td =
          renderer.renderTemplate('container:r');
      renderer.renderElement(_FakeTreeNode('node:s', 's'), 1, td, null);
      result = <String, Object?>{'td': _descTemplate(td)};
      break;

    case 'renderer_disposeElement_plain':
      final target.CompressibleRenderer<Object?, Object?, Object?> renderer =
          _makeRenderer(state, _FakeWrappedRenderer(state));
      final target.CompressibleTemplateData<Object?, Object?, Object?> td =
          renderer.renderTemplate('container:r');
      renderer.disposeElement(_FakeTreeNode('node:a', 'a'), 2, td, null);
      result = <String, Object?>{};
      break;

    case 'renderer_disposeElement_compressed':
      final target.CompressibleRenderer<Object?, Object?, Object?> renderer =
          _makeRenderer(
              state, _FakeWrappedRenderer(state, disposeCompressed: true));
      final target.CompressibleTemplateData<Object?, Object?, Object?> td =
          renderer.renderTemplate('container:r');
      td.compressedTreeNode =
          _FakeCompressedNode('cnode:x', <Object?>['x', 'y']);
      renderer.disposeElement(_FakeTreeNode('node:a', 'a'), 3, td, null);
      result = <String, Object?>{};
      break;

    case 'renderer_disposeTemplate':
      final target.CompressibleRenderer<Object?, Object?, Object?> renderer =
          _makeRenderer(state, _FakeWrappedRenderer(state));
      renderer.disposeTemplate(renderer.renderTemplate('container:r'));
      result = <String, Object?>{};
      break;

    case 'renderer_renderTwistie_true':
      final target.CompressibleRenderer<Object?, Object?, Object?> renderer =
          _makeRenderer(state, _FakeWrappedRenderer(state, twistie: true));
      result = <String, Object?>{
        'value': renderer.renderTwistie('a', 'twistie:dom'),
      };
      break;

    case 'renderer_renderTwistie_default_false':
      final target.CompressibleRenderer<Object?, Object?, Object?> renderer =
          _makeRenderer(state, _FakeWrappedRenderer(state));
      result = <String, Object?>{
        'value': renderer.renderTwistie('a', 'twistie:dom'),
      };
      break;

    case 'renderer_memoized_provider':
      final target.CompressibleRenderer<Object?, Object?, Object?> renderer =
          _makeRenderer(state, _FakeWrappedRenderer(state));
      final target.CompressedTreeNodeProvider<Object?, Object?> p1 =
          renderer.compressedTreeNodeProvider;
      final target.CompressedTreeNodeProvider<Object?, Object?> p2 =
          renderer.compressedTreeNodeProvider;
      result = <String, Object?>{'same': identical(p1, p2)};
      break;

    // ---- CompressibleStickyScrollDelegate ---------------------------------
    case 'sticky_constrain_empty':
      final target.CompressibleObjectTreeModelLike model =
          _FakeCompressibleObjectTreeModel(state, 'user:s', null);
      final _FakeSticky delegate =
          _FakeSticky(() => model, state, null, journalGet: false);
      result = <String, Object?>{
        'nodes': delegate
            .constrainStickyScrollNodes(
                <target.StickyScrollNode<Object?, Object?>>[], 3, 100)
            .map((target.StickyScrollNode<Object?, Object?> n) =>
                _descSticky(n, delegate))
            .toList(),
      };
      break;

    case 'sticky_constrain_no_overflow':
      final target.CompressibleObjectTreeModelLike model =
          _FakeCompressibleObjectTreeModel(state, 'user:s', null);
      final _FakeSticky delegate =
          _FakeSticky(() => model, state, null, journalGet: false);
      final List<target.StickyScrollNode<Object?, Object?>> nodes =
          <target.StickyScrollNode<Object?, Object?>>[
        _stickyNode(state, 's1', position: 0, height: 10),
        _stickyNode(state, 's2', position: 10, height: 10),
      ];
      result = <String, Object?>{
        'nodes': delegate
            .constrainStickyScrollNodes(nodes, 3, 100)
            .map((target.StickyScrollNode<Object?, Object?> n) =>
                _descSticky(n, delegate))
            .toList(),
      };
      break;

    case 'sticky_constrain_overflow':
      final target.CompressibleObjectTreeModelLike model =
          _FakeCompressibleObjectTreeModel(state, 'user:s', null);
      final _FakeSticky delegate =
          _FakeSticky(() => model, state, null, journalGet: false);
      state.compressed['b'] =
          _FakeCompressedNode('cnode:b', <Object?>['b'], false);
      state.compressed['c'] =
          _FakeCompressedNode('cnode:c', <Object?>['c', 'd'], false);
      final List<target.StickyScrollNode<Object?, Object?>> nodes =
          <target.StickyScrollNode<Object?, Object?>>[
        _stickyNode(state, 's1', position: 0, height: 40),
        _stickyNode(state, 's2', position: 40, height: 40, element: 'b'),
        _stickyNode(state, 's3', position: 80, height: 40, element: 'c'),
      ];
      result = <String, Object?>{
        'nodes': delegate
            .constrainStickyScrollNodes(nodes, 3, 100)
            .map((target.StickyScrollNode<Object?, Object?> n) =>
                _descSticky(n, delegate))
            .toList(),
      };
      break;

    case 'sticky_constrain_overflow_disabled':
      state.compressionEnabled = false;
      final target.CompressibleObjectTreeModelLike model =
          _FakeCompressibleObjectTreeModel(state, 'user:s', null);
      final _FakeSticky delegate =
          _FakeSticky(() => model, state, null, journalGet: false);
      final List<target.StickyScrollNode<Object?, Object?>> nodes =
          <target.StickyScrollNode<Object?, Object?>>[
        _stickyNode(state, 's1', position: 0, height: 40),
        _stickyNode(state, 's2', position: 40, height: 40),
        _stickyNode(state, 's3', position: 80, height: 40),
      ];
      result = <String, Object?>{
        'nodes': delegate
            .constrainStickyScrollNodes(nodes, 3, 100)
            .map((target.StickyScrollNode<Object?, Object?> n) =>
                _descSticky(n, delegate))
            .toList(),
      };
      break;

    case 'sticky_compress_incompressible_break':
      final target.CompressibleObjectTreeModelLike model =
          _FakeCompressibleObjectTreeModel(state, 'user:s', null);
      final _FakeSticky delegate =
          _FakeSticky(() => model, state, null, journalGet: false);
      state.compressed['a'] =
          _FakeCompressedNode('cnode:a', <Object?>['a'], false);
      state.compressed['b'] =
          _FakeCompressedNode('cnode:b', <Object?>['b'], true);
      result = <String, Object?>{
        'node': _descSticky(
          delegate.compressStickyNodes(<target.StickyScrollNode<Object?, Object?>>[
            _stickyNode(state, 's1', element: 'a'),
            _stickyNode(state, 's2', element: 'b'),
          ]),
          delegate,
        ),
      };
      break;

    case 'sticky_compress_elements':
      final target.CompressibleObjectTreeModelLike model =
          _FakeCompressibleObjectTreeModel(state, 'user:s', null);
      final _FakeSticky delegate =
          _FakeSticky(() => model, state, null, journalGet: false);
      state.compressed['a'] =
          _FakeCompressedNode('cnode:a', <Object?>['a', 'b'], false);
      state.compressed['c'] =
          _FakeCompressedNode('cnode:c', <Object?>['c', 'd'], false);
      result = <String, Object?>{
        'node': _descSticky(
          delegate.compressStickyNodes(<target.StickyScrollNode<Object?, Object?>>[
            _stickyNode(state, 's1', position: 0, height: 10, element: 'a'),
            _stickyNode(state, 's2',
                position: 10,
                height: 10,
                element: 'c',
                sourceNodePartiallyVisible: true),
          ]),
          delegate,
        ),
      };
      break;

    case 'sticky_getCompressedNode_missing':
      final target.CompressibleObjectTreeModelLike model =
          _FakeCompressibleObjectTreeModel(state, 'user:s', null);
      final _FakeSticky delegate =
          _FakeSticky(() => model, state, null, journalGet: false);
      result = <String, Object?>{
        'found': delegate.getCompressedNode(_FakeTreeNode('node:missing')) != null,
      };
      break;

    // ---- CompressibleObjectTree ------------------------------------------
    case 'compressibleTree_ctor':
      _makeCompressibleTree(
        state,
        compressionEnabled: true,
        keyboard: _FakeKeyboardProvider(state),
      );
      final _FakeBase base = state.lastBase!;
      result = <String, Object?>{
        'user': base.user,
        'model': _desc(base.model),
        'baseOptions': _keys(base.options),
        'rendererCount': base.renderers.length,
        'templateId': _desc((base.renderers[0] as dynamic).templateId),
        'hasSticky': base.options['stickyScrollDelegate'] != null,
        'hasKeyboard': base.options['keyboardNavigationLabelProvider'] != null,
      };
      break;

    case 'compressibleTree_setChildren':
      _makeCompressibleTree(state).setChildren(
        'root',
        <Object?>[_Token('e1'), _Token('e2')],
      );
      result = <String, Object?>{};
      break;

    case 'compressibleTree_updateOptions_enabled':
      _makeCompressibleTree(state).updateOptions(
        target.CompressibleObjectTreeOptionsUpdate<Object?>(
          compressionEnabled: false,
        ),
      );
      result = <String, Object?>{};
      break;

    case 'compressibleTree_updateOptions_default':
      _makeCompressibleTree(state).updateOptions();
      result = <String, Object?>{};
      break;

    case 'compressibleTree_isCompressionEnabled':
      state.compressionEnabled = false;
      result = <String, Object?>{
        'enabled': _makeCompressibleTree(state).isCompressionEnabled(),
      };
      break;

    case 'compressibleTree_getCompressedTreeNode_default':
      final target.CompressibleObjectTree<Object?, Object?> tree =
          _makeCompressibleTree(state);
      state.compressed['null'] =
          _FakeCompressedNode('cnode:default', <Object?>['root']);
      result = <String, Object?>{'node': _desc(tree.getCompressedTreeNode())};
      break;

    case 'compressibleTree_getCompressedTreeNode_explicit':
      final target.CompressibleObjectTree<Object?, Object?> tree =
          _makeCompressibleTree(state);
      state.compressed['el:9'] =
          _FakeCompressedNode('cnode:explicit', <Object?>['a', 'b']);
      result = <String, Object?>{
        'node': _desc(tree.getCompressedTreeNode('el:9')),
      };
      break;

    // ---- asObjectTreeOptions / keyboard label provider -------------------
    case 'keyboardNav_single':
      final target.CompressibleKeyboardNavigationLabelProvider<Object?> kp =
          _FakeKeyboardProvider(state);
      final target.ICompressedTreeNode<Object?> compressed =
          _compressed('cnode:one', <Object?>['a']);
      final target.CompressibleObjectTreeOptions<Object?, Object?>? opts =
          target.asObjectTreeOptions<Object?, Object?>(
        () => _SilentProvider(_FakeCompressedNode('cnode:one', <Object?>['a'])),
        target.CompressibleObjectTreeOptions<Object?, Object?>(
          keyboardNavigationLabelProvider: kp,
        ),
      );
      final Object label =
          opts!.keyboardNavigationLabelProvider!.getKeyboardNavigationLabel('a');
      result = <String, Object?>{'label': label.toString()};
      // Keep the compressed carrier referenced (mirrors the TS closure value).
      assert(compressed.elements.length == 1);
      break;

    case 'keyboardNav_compressed':
      final target.CompressibleKeyboardNavigationLabelProvider<Object?> kp =
          _FakeKeyboardProvider(state);
      final target.CompressibleObjectTreeOptions<Object?, Object?>? opts =
          target.asObjectTreeOptions<Object?, Object?>(
        () => _SilentProvider(
            _FakeCompressedNode('cnode:two', <Object?>['a', 'b'])),
        target.CompressibleObjectTreeOptions<Object?, Object?>(
          keyboardNavigationLabelProvider: kp,
        ),
      );
      final Object label =
          opts!.keyboardNavigationLabelProvider!.getKeyboardNavigationLabel('a');
      result = <String, Object?>{'label': label.toString()};
      break;

    case 'keyboardNav_throws':
      final target.CompressibleKeyboardNavigationLabelProvider<Object?> kp =
          _FakeKeyboardProvider(state);
      final target.CompressibleObjectTreeOptions<Object?, Object?>? opts =
          target.asObjectTreeOptions<Object?, Object?>(
        () => throw StateError('boom'),
        target.CompressibleObjectTreeOptions<Object?, Object?>(
          keyboardNavigationLabelProvider: kp,
        ),
      );
      final Object label =
          opts!.keyboardNavigationLabelProvider!.getKeyboardNavigationLabel('a');
      result = <String, Object?>{'label': label.toString()};
      break;

    default:
      throw StateError('unknown truth case: $name');
  }

  return <String, Object?>{'journal': state.journal, 'result': result};
}

void main() {
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    expected[entry[0] as String] = _norm(entry[1]);
  }

  for (final String name in expected.keys) {
    test('case: $name', () async {
      final _State state = _State();
      _install(state);
      final Object? actual = _norm(await _runCase(name, state));
      expect(actual, equals(expected[name]), reason: name);
    });
  }
}
