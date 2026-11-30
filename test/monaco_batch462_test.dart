// 1:1 replay of editor/browser/widget/multi_diff_editor/multiDiffEditorOptions.ts.
// Truth: tool/ts2dart/_batch462_truth.cjs -> batch462_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/browser/widget/multi_diff_editor/multi_diff_editor_options.dart'
    show getMultiDiffEditorVariantConfiguration;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch462_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  test('getMultiDiffEditorVariantConfiguration matches the real TS results', () {
    for (final entry in expected.entries) {
      final c = getMultiDiffEditorVariantConfiguration(entry.key);
      final Map<String, Object?> e = (entry.value as Map).cast<String, Object?>();
      final Map<dynamic, dynamic> insets = e['horizontalInsets'] as Map<dynamic, dynamic>;
      final actual = <String, Object?>{
        'diffEditorVariant': c.diffEditorVariant,
        'classNames': c.classNames,
        'horizontalInsets': <String, Object?>{
          'left': insets['left'],
          'right': insets['right'],
        },
        'headerHeight': c.headerHeight,
        'contentBottomPadding': c.contentBottomPadding,
        'headerClickToCollapse': c.headerClickToCollapse,
        'hideOriginalLineNumbers': c.diffEditorOptions?.hideOriginalLineNumbers,
      };
      expect(actual, entry.value, reason: entry.key);
    }
    expect(expected.length, 3);
  });
}
