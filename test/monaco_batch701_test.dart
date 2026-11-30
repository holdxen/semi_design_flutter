// 1:1 replay of dataTree.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/tree/data_tree.dart'
    as dt;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch701_truth.json').readAsStringSync())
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

class _Model {
  _Model(this.calls);
  final List<Object?> calls;
  void setChildren(Object? element, List<Object?> children,
      [Map<String, Object?>? opts]) {
    calls.add(<Object?>[
      'setChildren',
      element == null ? 'root' : element,
      children.map((Object? c) => (c as dt.TreeElement<String>).element).toList(),
      opts?.keys.toList() ?? <Object?>[],
    ]);
  }
  void resort(Object? element, bool recursive) =>
      calls.add(<Object?>['resort', element, recursive]);
  void rerender(Object element) => calls.add(<Object?>['rerender', element]);
}

class _Base extends dt.DataTreeBase {
  _Base(String user, Object container, Object delegate, List<Object> renderers,
      Map<String, Object?> options, this.calls)
      : super(user, container, delegate, renderers, options) {
    calls.add(<Object?>['ctor', user, renderers.length]);
    model = _Model(calls);
  }
  final List<Object?> calls;
  @override
  dynamic get view => _View(calls);
  @override
  void setFocus(List<Object> focus) => calls.add(<Object?>['setFocus', focus]);
  @override
  void setSelection(List<Object> selection) =>
      calls.add(<Object?>['setSelection', selection]);
  @override
  set scrollTop(num value) => calls.add(<Object?>['scrollTop', value]);
}

class _View {
  _View(this.calls);
  final List<Object?> calls;
  void rerender() => calls.add(<Object?>['view.rerender']);
}

class _Source extends dt.DataSource<String, String> {
  static const Map<String, List<String>> data = <String, List<String>>{
    'root': <String>['a', 'b'],
    'a': <String>['a1', 'a2'],
    'b': <String>['b1'],
  };
  @override
  Iterable<String> getChildren(Object element) =>
      data[element] ?? const <String>[];
  @override
  bool? hasChildren(String element) => (data[element] ?? const <String>[]).isNotEmpty;
}

class _Identity implements dt.IdentityProvider<String> {
  @override
  Object getId(String element) => element;
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<Object?> calls;
  setUp(() {
    calls = <Object?>[];
    dt.createDataTreeBase = (
      String user,
      Object container,
      Object delegate,
      List<Object> renderers,
      Map<String, Object?> options,
    ) =>
        _Base(user, container, delegate, renderers, options, calls);
  });

  dt.DataTree<String, String, void> create([
    dt.DataTreeOptions<String>? options,
  ]) =>
      dt.DataTree<String, String, void>(
          'user', 'container', <Object?>{}, <Object>[], _Source(), options);

  List<Object?> filtered(List<String> kinds) =>
      calls.where((Object? c) => kinds.contains((c as List<Object?>)[0])).toList();

  test('constructor', () {
    final tree = create(dt.DataTreeOptions<String>(identityProvider: _Identity()));
    expect(
      <Object?>[
        <Object?>['val', tree.user],
        <Object?>['val', (tree.getInput() == null).toString()],
        <Object?>['vals', jsonEncode(calls)],
      ],
      equals(expected['constructor']),
    );
  });

  test('setInput undefined', () {
    final tree = create();
    tree.setInput(null);
    expect(
      <Object?>['vals', jsonEncode(filtered(<String>['setChildren']))],
      equals(expected['setInput undefined']!.single),
    );
  });

  test('setInput builds tree', () {
    final tree = create(dt.DataTreeOptions<String>(identityProvider: _Identity()));
    tree.setInput('root');
    final Object? actual = <Object?>[
      <Object?>['vals', jsonEncode(filtered(<String>['setChildren']))],
      <Object?>['val', tree.getInput()],
    ];
    expect(actual, equals(expected['setInput builds tree']));
  });

  test('setInput viewState needs identity', () {
    final tree = create();
    String? message;
    try {
      tree.setInput('root', dt.DataTreeViewState(
        expanded: <String, Object?>{},
        focus: <String>{},
        selection: <String>{},
      ));
    } on dt.TreeError catch (e) {
      message = e.message;
    }
    expect(
      <Object?>['err', 'TreeError', message],
      equals(expected['setInput viewState needs identity']!.single),
    );
  });

  test('setInput with viewState', () {
    final tree = create(dt.DataTreeOptions<String>(identityProvider: _Identity()));
    tree.setInput('root', dt.DataTreeViewState(
      expanded: <String, Object?>{},
      focus: <String>{'a1'},
      selection: <String>{'b1'},
      scrollTop: 42,
    ));
    expect(
      <Object?>['vals', jsonEncode(filtered(<String>[
        'setFocus', 'setSelection', 'scrollTop',
      ]))],
      equals(expected['setInput with viewState']!.single),
    );
  });

  test('updateChildren', () {
    final tree = create(dt.DataTreeOptions<String>(identityProvider: _Identity()));
    String? message;
    try {
      tree.updateChildren('a');
    } on dt.TreeError catch (e) {
      message = e.message;
    }
    expect(
      <Object?>['err', 'TreeError', message],
      equals(expected['updateChildren']!.single),
    );
    expect(
      <Object?>[
        <Object?>['err', 'TreeError', message],
      ],
      equals(<Object?>[expected['updateChildren']!.single]),
    );
  });

  test('resort and refresh', () {
    final tree = create();
    tree.setInput('root');
    calls.clear();
    tree.resort('a');
    tree.resort('a', false);
    tree.refresh();
    tree.refresh('a');
    expect(
      <Object?>['vals', jsonEncode(calls)],
      equals(expected['resort and refresh']!.single),
    );
  });
}
