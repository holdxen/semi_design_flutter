// 1:1 replay of tree.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/tree/tree.dart'
    as tree;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch702_truth.json').readAsStringSync())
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

void main() {
  final Map<String, List<Object?>> expected = _cases();

  test('enums', () {
    final List<Object?> actual = <Object?>[
      tree.TreeVisibility.Hidden,
      tree.TreeVisibility.Visible,
      tree.TreeVisibility.Recurse,
      tree.TreeDragOverBubble.Down,
      tree.TreeDragOverBubble.Up,
      tree.ObjectTreeElementCollapseState.Expanded,
      tree.ObjectTreeElementCollapseState.Collapsed,
      tree.ObjectTreeElementCollapseState.PreserveOrExpanded,
      tree.ObjectTreeElementCollapseState.PreserveOrCollapsed,
      <Object?>[
        tree.TreeMouseEventTarget.Unknown,
        tree.TreeMouseEventTarget.Twistie,
        tree.TreeMouseEventTarget.Element,
        tree.TreeMouseEventTarget.Filter,
      ].join(','),
    ].map((Object? v) => <Object?>['val', v.toString()]).toList();
    expect(actual, equals(expected['enums']));
  });

  test('TreeError', () {
    final tree.TreeError e = tree.TreeError('user', 'boom');
    expect(
      <Object?>[
        <Object?>['val', e.message],
        <Object?>['val', e.runtimeType.toString()],
      ],
      equals(expected['TreeError']),
    );
  });

  test('WeakMapper', () {
    int calls = 0;
    final tree.WeakMapper<Map<String, Object?>, String> mapper =
        tree.WeakMapper<Map<String, Object?>, String>((Map<String, Object?> k) {
      calls++;
      return k['id'] as String;
    });
    final Map<String, Object?> a = <String, Object?>{'id': 'a'};
    final Map<String, Object?> b = <String, Object?>{'id': 'b'};
    expect(
      <Object?>[
        <Object?>['val', mapper.map(a)],
        <Object?>['val', mapper.map(a)],
        <Object?>['val', mapper.map(b)],
        <Object?>['val', calls.toString()],
      ],
      equals(expected['WeakMapper']),
    );
  });

  test('drag over reactions', () {
    final List<Object?> actual = <tree.TreeDragOverReaction>[
      tree.TreeDragOverReactions.acceptBubbleUp(),
      tree.TreeDragOverReactions.acceptBubbleDown(),
      tree.TreeDragOverReactions.acceptBubbleDown(true),
      tree.TreeDragOverReactions.acceptCopyBubbleUp(),
      tree.TreeDragOverReactions.acceptCopyBubbleDown(),
      tree.TreeDragOverReactions.acceptCopyBubbleDown(true),
    ].map((tree.TreeDragOverReaction r) =>
        <Object?>['json', jsonEncode(r.toJson())]).toList();
    expect(actual, equals(expected['drag over reactions']));
  });
}
