// 1:1 replay of diffEditor/features/revertButtonsFeature.ts.
// Truth: tool/ts2dart/_batch518_truth.cjs -> batch518_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/browser/dom.dart' show DomEvent;
import '../lib/src/monaco/editor/browser/widget/diff_editor/features/revert_buttons_feature.dart'
    show RevertButton;
import '../lib/src/monaco/editor/common/core/ranges/line_range.dart' show LineRange;
import '../lib/src/monaco/editor/common/diff/range_mapping.dart'
    show LineRangeMapping;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch518_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Widget {
  _Widget(this.calls);
  final List<String> calls;
  void revert(Object mapping) => calls.add('revert');
  void revertRangeMappings(Object mappings) => calls.add('revertRanges');
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('RevertButton matches real TS truth', () {
    final List<String> calls = <String>[];
    final RevertButton btn = RevertButton(7, _Widget(calls), LineRangeMapping(LineRange(1, 1), LineRange(1, 1)), false);
    final Map<String, Object?> buttonTruth =
        expected['button'] as Map<String, Object?>;
    expect(btn.getId(), buttonTruth['id'], reason: 'id');
    expect(btn.getDomNode().getAttribute('title'), buttonTruth['title'],
        reason: 'title');
    expect(btn.getDomNode().className, buttonTruth['classes'], reason: 'classes');
    expect(btn.getPosition(), buttonTruth['position'], reason: 'position');

    btn.getDomNode().dispatchEvent('click', DomEvent('click'));
    expect(calls, expected['click'], reason: 'click');
    btn.dispose();

    final RevertButton selection =
        RevertButton(3, _Widget(calls), <Object>[], true);
    final Map<String, Object?> selectionTruth =
        expected['selectionButton'] as Map<String, Object?>;
    expect(selection.getId(), selectionTruth['id'], reason: 'selection id');
    expect(selection.getDomNode().getAttribute('title'), selectionTruth['title'],
        reason: 'selection title');
    selection.dispose();
  });
}
