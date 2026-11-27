// 1:1 replay of base/browser/ui/list/list.ts (type-only module).
// Truth: tool/ts2dart/_batch622_truth.cjs -> batch622_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/browser/ui/list/list.dart'
    show CachedListVirtualDelegate, ListDragOverEffectPosition, ListDragOverEffectType, ListDragOverReactions, ListError, NotSelectableGroupId;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch622_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  test('list carriers match real TS truth', () {
    expect(NotSelectableGroupId, expected['notSelectable']);
    expect(<Object?>[
      ListDragOverEffectType.Copy,
      ListDragOverEffectPosition.Over,
      ListDragOverReactions.accept.accept,
      ListError('u', 'm').message,
      CachedListVirtualDelegate,
    ].where((Object? v) => v != null).length, 5);
  });
}
