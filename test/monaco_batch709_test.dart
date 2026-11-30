// 1:1 replay of objectTreeModel.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/tree/object_tree_model.dart'
    as om;
import 'package:semi_design_flutter/src/monaco/base/browser/ui/tree/tree.dart'
    show ObjectTreeElementCollapseState, ITreeSorter, ITreeNode, TreeError;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch709_truth.json').readAsStringSync())
        as Map<String, Object?>;

Map<String, List<Object?>> _cases() {
  final Map<String, List<Object?>> out = <String, List<Object?>>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> pair = raw as List<Object?>;
    out[pair[0] as String] =
        ((pair[1] as Map<String, Object?>)['asserts'] as List<Object?>)
            .cast<Object?>();
  }
  return out;
}

class _Node implements ITreeNode<String, void> {
  _Node(this.element, this.collapsed, [List<ITreeNode<String, void>>? children])
      : children = children ?? <ITreeNode<String, void>>[];
  @override
  final String element;
  @override
  final List<ITreeNode<String, void>> children;
  @override
  final bool collapsed;
  @override
  int get depth => 0;
  @override
  int get visibleChildrenCount => 0;
  @override
  int get visibleChildIndex => 0;
  @override
  int get collapsible => 1;
}

class _Element implements om.ObjectTreeElement<String> {
  _Element(this.element, [this.collapsed]);
  @override
  final String element;
  @override
  Iterable<om.ObjectTreeElement<String>>? get children => null;
  @override
  bool? get collapsible => null;
  @override
  final Object? collapsed;
}

class _Identity implements om.ObjectTreeIdentityProvider<String> {
  @override
  Object getId(String element) => element;
}

class _Sorter implements ITreeSorter<String> {
  @override
  int compare(String a, String b) => a.compareTo(b);
}

class _IndexModel implements om.IndexTreeModel {
  _IndexModel(this.calls);
  final List<Object?> calls;
  @override
  void splice(List<int> location, num deleteCount, List<Object?> children,
      Map<String, Object?> options) {
    calls.add('splice,${location.join(',')},$deleteCount,'
        '${children.map((Object? c) {
          final dynamic d = c;
          return '${d.element}:${d.collapsed ?? 'undefined'}';
        }).join('|')}');
    for (final Object? c in children) {
      (options['onDidCreateNode'] as Function?)?.call(
          _Node('${(c as dynamic).element}', (c as dynamic).collapsed == true));
    }
  }
  @override
  void rerender(List<int> location) => calls.add('rerender,${location.join(',')}');
  @override
  Object getNode(List<int> location) => _Node('root', false, <ITreeNode<String, void>>[
        _Node('b', false), _Node('a', true),
      ]);
  @override
  Object? getFirstElementChild(List<int> location) => 'first';
  @override
  Object? getLastElementAncestor(List<int> location) => 'last';
  @override
  int getListIndex(List<int> location) => 7;
  @override
  int getListRenderCount(List<int> location) => 3;
  @override
  bool isCollapsible(List<int> location) => true;
  @override
  bool setCollapsible(List<int> location, bool? collapsible) {
    calls.add('setCollapsible,$collapsible');
    return true;
  }
  @override
  bool isCollapsed(List<int> location) => false;
  @override
  bool setCollapsed(List<int> location, bool? collapsed, bool? recursive) {
    calls.add('setCollapsed,$collapsed,$recursive');
    return true;
  }
  @override
  void expandTo(List<int> location) => calls.add('expandTo');
  @override
  void refilter() => calls.add('refilter');
  @override
  List<int> getNodeLocation(Object node) => <int>[0];
  @override
  List<int> getParentNodeLocation(List<int> location) => <int>[0];
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<Object?> calls;
  setUp(() {
    calls = <Object?>[];
    om.createIndexTreeModel = (user, rootRef, options) => _IndexModel(calls);
  });

  om.ObjectTreeModel<String, void> mk([
    om.ObjectTreeModelOptions<String, void>? options,
  ]) =>
      om.ObjectTreeModel<String, void>('user', options);

  List<Object?> strings() => calls.map((Object? c) => c.toString()).toList();

  test('constructor', () {
    final om.ObjectTreeModel<String, void> model = mk();
    expect(
      <Object?>[
        <Object?>['val', model.size.toString()],
        <Object?>['val', (model.rootRef == null).toString()],
      ],
      equals(expected['constructor']),
    );
  });

  test('setChildren', () {
    final om.ObjectTreeModel<String, void> model = mk();
    model.setChildren(null, <om.ObjectTreeElement<String>>[
      _Element('a', ObjectTreeElementCollapseState.Collapsed),
      _Element('b', false),
    ]);
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(strings())],
        <Object?>['val', model.size.toString()],
      ],
      equals(expected['setChildren']),
    );
  });

  test('setChildren with identity', () {
    final om.ObjectTreeModel<String, void> model = mk(
        om.ObjectTreeModelOptions<String, void>(identityProvider: _Identity()));
    model.setChildren(null,
        <om.ObjectTreeElement<String>>[_Element('a', true), _Element('b')]);
    expect(
      <Object?>['vals', jsonEncode(strings())],
      equals(expected['setChildren with identity']![0]),
    );
    model.setChildren('a', <om.ObjectTreeElement<String>>[_Element('x')]);
    expect(
      <Object?>['vals', jsonEncode(strings())],
      equals(expected['setChildren with identity']![1]),
    );
  });

  test('resort', () {
    final om.ObjectTreeModel<String, void> noSorter = mk();
    noSorter.resort(null);
    expect(
      <Object?>['val', calls.length.toString()],
      equals(expected['resort']![0]),
    );
    calls.clear();
    final om.ObjectTreeModel<String, void> sorted =
        mk(om.ObjectTreeModelOptions<String, void>(sorter: _Sorter()));
    sorted.resort(null);
    expect(
      <Object?>['vals', jsonEncode(strings())],
      equals(expected['resort']![1]),
    );
    calls.clear();
    sorted.resort('a', false);
    expect(
      <Object?>['vals', jsonEncode(strings())],
      equals(expected['resort']![2]),
    );
  });

  test('forwarding', () {
    final om.ObjectTreeModel<String, void> model = mk();
    model.setChildren(null, <om.ObjectTreeElement<String>>[_Element('a')]);
    calls.clear();
    model.rerender(null);
    final List<Object?> actual = <Object?>[
      model.getFirstElementChild(),
      model.getLastElementAncestor(),
      model.getListIndex('a'),
      model.getListRenderCount('a'),
      model.has('a'),
      model.isCollapsible('a'),
      model.setCollapsible('a', true),
      model.isCollapsed('a'),
      model.setCollapsed('a', true, false),
    ];
    model.expandTo('a');
    model.refilter();
    expect(
      <Object?>[
        ...actual.map((Object? v) => <Object?>['val', v.toString()]),
        <Object?>['vals', jsonEncode(strings().where((Object? s) =>
            s.toString().startsWith('rerender') ||
            s.toString().startsWith('setCollapsible') ||
            s.toString().startsWith('setCollapsed') ||
            s.toString().startsWith('expandTo') ||
            s.toString().startsWith('refilter')).toList())],
      ],
      equals(expected['forwarding']),
    );
  });

  test('getNode unknown', () {
    final om.ObjectTreeModel<String, void> model = mk();
    String? name, message;
    try {
      model.getNode('missing');
    } on TreeError catch (e) {
      name = e.runtimeType.toString();
      message = e.message.replaceFirst('TreeError [user] ', '');
    }
    expect(
      <Object?>[
        <Object?>['val', name],
        <Object?>['val', message],
      ],
      equals(expected['getNode unknown']),
    );
  });
}
