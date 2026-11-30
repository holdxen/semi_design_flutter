// 1:1 replay of modelLineProjection.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/model_line_projection_data.dart'
    show ModelLineProjectionData;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/model_line_projection.dart'
    as mp;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch719_truth.json').readAsStringSync())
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
  final String text = 'hello world!';
  String getLineContent(int n) => text;
  int getLineLength(int n) => text.length;
  int getLineMinColumn(int n) => 1;
  int getLineMaxColumn(int n) => text.length + 1;
  String getValueInRange(Map<String, Object?> r) => text.substring(
      ((r['startColumn'] as int) - 1), ((r['endColumn'] as int) - 1));
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  final _Model model = _Model();

  test('identity', () {
    final mp.IModelLineProjection p = mp.createModelLineProjection(null, true);
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          p.isVisible(),
          p.getViewLineCount(),
          p.getViewLineContent(model, 1, 0),
          p.getViewLineLength(model, 1, 0),
          p.getViewLineMinColumn(model, 1, 0),
          p.getViewLineMaxColumn(model, 1, 0),
          p.getViewLineContinuesWithWrappedLine(0),
        ].map((Object? v) => v.toString()).toList())],
        <Object?>['val', (p.getProjectionData() == null).toString()],
        <Object?>['val',
            mp.createModelLineProjection(null, false).getViewLineCount().toString()],
      ],
      equals(expected['identity']),
    );
  });

  test('wrapped', () {
    final mp.IModelLineProjection p = mp.createModelLineProjection(
        ModelLineProjectionData(null, null, <int>[5, 10], <num>[5, 10], 0),
        true);
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          p.getViewLineCount(),
          p.getViewLineContent(model, 1, 0),
          p.getViewLineContent(model, 1, 1),
          p.getViewLineLength(model, 1, 1),
          p.getViewLineMaxColumn(model, 1, 1),
          p.getViewLineContinuesWithWrappedLine(0),
        ].map((Object? v) => v.toString()).toList())],
        <Object?>['val', p.getModelColumnOfViewPosition(0, 3).toString()],
        <Object?>['val', p.getViewPositionOfModelPosition(1, 7).toString()],
      ],
      equals(expected['wrapped']),
    );
  });

  test('injected', () {
    final mp.IModelLineProjection p = mp.createModelLineProjection(
        ModelLineProjectionData(
          <int>[3],
          <Map<String, dynamic>>[<String, dynamic>{'content': '<i>'}],
          <int>[6],
          <num>[6],
          0,
        ),
        true);
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          p.getViewLineCount(),
          p.getViewLineContent(model, 1, 0),
          p.getModelColumnOfViewPosition(0, 5),
        ].map((Object? v) => v.toString()).toList())],
      ],
      equals(expected['injected']),
    );
  });

  test('hidden and setVisible', () {
    final mp.IModelLineProjection p = mp.createModelLineProjection(
        ModelLineProjectionData(null, null, <int>[5, 10], <num>[5, 10], 0),
        false);
    final List<Object?> actual = <Object?>[
      <Object?>['val', p.getViewLineCount().toString()],
    ];
    p.setVisible(true);
    actual.add(<Object?>['val', p.getViewLineCount().toString()]);
    expect(actual, equals(expected['hidden and setVisible']));
  });
}
