// 1:1 replay of listPaging.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/list/list_paging.dart'
    as lp;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch713_truth.json').readAsStringSync())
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

class _D implements IDisposable {
  @override
  void dispose() {}
}

class _List implements lp.PagedListView {
  _List(this.calls, this.renderers, this.options);
  final List<Object?> calls;
  @override
  final List<Object> renderers;
  @override
  final Map<String, Object?> options;
  @override
  int length = 0;
  @override
  num scrollTop = 0;
  @override
  num scrollLeft = 0;
  @override
  void splice(int start, int deleteCount, List<Object?> items) {
    calls.add('splice,$start,$deleteCount,${jsonEncode(items)}');
    length += items.length - deleteCount;
  }
  @override
  void updateOptions(Map<String, Object?> o) =>
      calls.add('updateOptions,${jsonEncode(o)}');
  @override
  Object getHTMLElement() => 'html';
  @override
  void domFocus() => calls.add('domFocus');
  @override
  Object get onDidFocus => Object();
  @override
  Object get onDidBlur => Object();
  @override
  Object get onDidDispose => Object();
  @override
  Object get onMouseClick => Object();
  @override
  Object get onMouseDblClick => Object();
  @override
  Object get onTap => Object();
  @override
  Object get onPointer => Object();
  @override
  Object get onDidChangeFocus => Object();
  @override
  Object get onDidChangeSelection => Object();
  @override
  Object get onContextMenu => Object();
  @override
  void setAnchor(int? index) => calls.add('setAnchor,$index');
  @override
  int? getAnchor() => 3;
  @override
  void setFocus(List<int> indexes) => calls.add('setFocus,${jsonEncode(indexes)}');
  @override
  void focusNext([int? n, bool? loop]) => calls.add('focusNext,$n,$loop');
  @override
  void focusPrevious([int? n, bool? loop]) =>
      calls.add('focusPrevious,$n,$loop');
  @override
  Future<void> focusNextPage() async => calls.add('focusNextPage');
  @override
  Future<void> focusPreviousPage() async => calls.add('focusPreviousPage');
  @override
  void focusLast() => calls.add('focusLast');
  @override
  void focusFirst() => calls.add('focusFirst');
  @override
  List<int> getFocus() => <int>[1, 2];
  @override
  void setSelection(List<int> indexes, [Object? browserEvent]) =>
      calls.add('setSelection,${jsonEncode(indexes)},${browserEvent != null}');
  @override
  List<int> getSelection() => <int>[2];
  @override
  void layout([int? height, int? width]) => calls.add('layout,$height,$width');
  @override
  void triggerTypeNavigation() => calls.add('triggerTypeNavigation');
  @override
  void reveal(int index, [num? relativeTop]) =>
      calls.add('reveal,$index,$relativeTop');
  @override
  void style(Object styles) => calls.add('style,${jsonEncode(styles)}');
  @override
  void dispose() => calls.add('dispose');
}

class _Model {
  _Model(this.calls);
  final List<Object?> calls;
  final int length = 3;
  String get(int index) => 'item$index';
  Object onDidIncrementLength(void Function(int) cb) {
    calls.add('onDidIncrementLength');
    return _D();
  }
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<Object?> calls;
  setUp(() {
    calls = <Object?>[];
    lp.createPagedListView = (user, container, delegate, renderers, options) {
      calls.add('list.ctor,$user,${renderers.length}');
      return _List(calls, renderers, options);
    };
  });

  lp.PagedList<String> mk() => lp.PagedList<String>(
      'user', 'container', <Object?>{}, <Object>[
    <String, Object?>{'templateId': 'tpl'},
  ]);

  List<Object?> strings() => calls.map((Object? c) => c.toString()).toList();

  test('constructor', () {
    mk();
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(strings())],
        <Object?>['val', 'false'],
      ],
      equals(expected['constructor']),
    );
  });

  test('model setter', () {
    final lp.PagedList<String> p = mk();
    calls.clear();
    p.model = _Model(calls);
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(strings())],
      ],
      equals(expected['model setter']),
    );
  });

  test('delegation', () {
    final lp.PagedList<String> p = mk();
    p.model = _Model(calls);
    calls.clear();
    p.updateOptions(<String, Object?>{'a': 1});
    final List<Object?> actual = <Object?>[
      <Object?>['val', p.getHTMLElement()],
      <Object?>['val', p.getAnchor().toString()],
    ];
    p.domFocus();
    p.setAnchor(5);
    p.setFocus(<int>[1, 2]);
    p.focusNext(2, true);
    p.focusPrevious(1, false);
    p.focusLast();
    p.focusFirst();
    actual.add(<Object?>['vals', jsonEncode(strings())]);
    calls.clear();
    p.setSelection(<int>[2], <Object?>{});
    p.layout(100, 200);
    p.reveal(2, 0.5);
    p.style(<String, Object?>{'s': 1});
    actual.add(<Object?>['val', jsonEncode(p.getFocus())]);
    actual.add(<Object?>['val', jsonEncode(p.getSelection())]);
    p.dispose();
    actual.add(<Object?>['vals', jsonEncode(strings())]);
    expect(actual, equals(expected['delegation']));
  });

  test('selected elements', () {
    final lp.PagedList<String> p = mk();
    p.model = _Model(calls);
    expect(
      <Object?>[
        <Object?>['val', jsonEncode(p.getSelectedElements())],
      ],
      equals(expected['selected elements']),
    );
  });
}
