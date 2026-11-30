// 1:1 replay of editor/browser/widget/multi_diff_editor/workbenchUIElementFactory.ts.
// Truth: tool/ts2dart/_batch556_truth.cjs -> batch556_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/browser/widget/multi_diff_editor/workbench_ui_element_factory.dart'
    show MultiDiffEditorItemLabelKind;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch556_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  test('label kinds match real TS truth', () {
    expect(MultiDiffEditorItemLabelKind.Primary, expected['primary']);
    expect(MultiDiffEditorItemLabelKind.Secondary, expected['secondary']);
  });
}
