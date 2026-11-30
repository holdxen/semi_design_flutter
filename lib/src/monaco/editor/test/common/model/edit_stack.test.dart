// 1:1 port of vscode/src/vs/editor/test/common/model/editStack.test.ts.
// Truth: tool/ts2dart/_batch619_truth.cjs -> batch619_truth.json
import 'dart:convert';
import 'dart:io';

import '../../../common/core/selection.dart' show Selection;
import '../../../common/core/text_change.dart' show TextChange;
import '../../../common/model/edit_stack.dart' show SingleModelEditStackData;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch619_truth.json').readAsStringSync())
        as Map<String, dynamic>);

/// 1:1 replay of the official `EditStack` suite.
void runAll() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final Map<String, dynamic> e = (expected['stack'] as Map<dynamic, dynamic>)
      .cast<String, dynamic>();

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

  void check(Object? a, Object? b, String label) {
    if (a.toString() != b.toString()) {
      throw StateError('editStack $label: expected $b, got $a');
    }
  }

  check(actual.beforeVersionId, e['beforeVersionId'], 'beforeVersionId');
  check(actual.afterVersionId, e['afterVersionId'], 'afterVersionId');
  check(actual.beforeEOL, e['beforeEOL'], 'beforeEOL');
  check(actual.afterEOL, e['afterEOL'], 'afterEOL');
  check(
    actual.beforeCursorState!
        .map((Selection s) => <Object?>[
              s.selectionStartLineNumber,
              s.selectionStartColumn,
              s.positionLineNumber,
              s.positionColumn,
            ])
        .toList(),
    e['beforeCursorState'],
    'beforeCursorState',
  );
  check(
    actual.afterCursorState!
        .map((Selection s) => <Object?>[
              s.selectionStartLineNumber,
              s.selectionStartColumn,
              s.positionLineNumber,
              s.positionColumn,
            ])
        .toList(),
    e['afterCursorState'],
    'afterCursorState',
  );
  check(
    actual.changes
        .map((TextChange c) => <Object?>[
              c.oldPosition,
              c.oldText,
              c.newPosition,
              c.newText,
            ])
        .toList(),
    e['changes'],
    'changes',
  );
}
