// 1:1 replay of editor/common/view_model/glyphLanesModel.ts.
// Truth: tool/ts2dart/_batch546_truth.cjs -> batch546_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/common/view_model/glyph_lanes_model.dart'
    show GlyphMarginLanesModel;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch546_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('GlyphMarginLanesModel matches real TS truth', () {
    final GlyphMarginLanesModel model = GlyphMarginLanesModel(10);
    List<Object?> snap(List<int> lines) => <Object?>[
        model.requiredLanes,
        for (final int line in lines) model.getLanesAtLine(line),
      ];

    expect(snap(<int>[1, 0]), expected['initial']);
    model.push(1, Range(1, 1, 3, 1));
    expect(<Object?>[
      model.requiredLanes,
      model.getLanesAtLine(1),
      model.getLanesAtLine(2),
      model.getLanesAtLine(3),
      model.getLanesAtLine(4),
    ], expected['left']);
    model.push(3, Range(2, 1, 2, 1));
    expect(<Object?>[
      model.requiredLanes,
      model.getLanesAtLine(2),
      model.getLanesAtLine(3),
    ], expected['right']);
    model.push(2, Range(5, 1, 5, 1), true);
    expect(<Object?>[
      model.requiredLanes,
      model.getLanesAtLine(1),
      model.getLanesAtLine(5),
      model.getLanesAtLine(6),
    ], expected['persist']);
    model.reset(5);
    expect(<Object?>[
      model.requiredLanes,
      model.getLanesAtLine(1),
      model.getLanesAtLine(5),
    ], expected['reset']);
    model.push(3, Range(1, 1, 1, 1));
    expect(<Object?>[
      model.requiredLanes,
      model.getLanesAtLine(1),
    ], expected['afterReset']);
  });
}
