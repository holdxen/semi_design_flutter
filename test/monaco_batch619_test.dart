// 1:1 replay of editor/test/common/model/editStack.test.ts.
// Truth: tool/ts2dart/_batch619_truth.cjs -> batch619_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/core/selection.dart' show Selection;
import '../lib/src/monaco/editor/common/core/text_change.dart' show TextChange;
import '../lib/src/monaco/editor/common/model/edit_stack.dart'
    show SingleModelEditStackData;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch619_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final Map<String, dynamic> e = (expected['stack'] as Map<dynamic, dynamic>)
      .cast<String, dynamic>();

  test('SingleModelEditStackData roundtrip matches real TS truth', () {
    final SingleModelEditStackData data = SingleModelEditStackData(
      1,
      2,
      0,
      0,
      <Selection>[Selection(10, 2, 10, 2)],
      <Selection>[Selection(10, 1, 10, 1)],
      <TextChange>[TextChange(428, '\uFEFF', 428, '')],
    );
    final SingleModelEditStackData actual =
        SingleModelEditStackData.deserialize(data.serialize());
    expect(actual.beforeVersionId, e['beforeVersionId']);
    expect(actual.afterVersionId, e['afterVersionId']);
    expect(actual.beforeEOL, e['beforeEOL']);
    expect(actual.afterEOL, e['afterEOL']);
    expect(
      actual.beforeCursorState!
          .map((Selection s) => <Object?>[
                s.selectionStartLineNumber,
                s.selectionStartColumn,
                s.positionLineNumber,
                s.positionColumn,
              ])
          .toList(),
      e['beforeCursorState'],
    );
    expect(
      actual.afterCursorState!
          .map((Selection s) => <Object?>[
                s.selectionStartLineNumber,
                s.selectionStartColumn,
                s.positionLineNumber,
                s.positionColumn,
              ])
          .toList(),
      e['afterCursorState'],
    );
    expect(
      actual.changes
          .map((TextChange c) => <Object?>[
                c.oldPosition,
                c.oldText,
                c.newPosition,
                c.newText,
              ])
          .toList(),
      e['changes'],
    );
  });
}
