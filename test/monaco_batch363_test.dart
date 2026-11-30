import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/diff_editor_view_model.dart'
    as diff_editor_view_model;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch363_truth.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

List<Object?> _truthList(Object? value) => (value as List).cast<Object?>();

Map<String, Object?> _replay(String category, Map<String, dynamic> config) =>
    diff_editor_view_model.replayScenario(category, config);

void main() {
  group('diffEditorViewModel.ts meta', () {
    test('exports match transpiled source', () {
      expect(
        _replay('meta', const <String, dynamic>{})['exports'],
        equals(_truthList(_truth['exports'])),
      );
    });
  });

  group('diffEditorViewModel.ts scenarios', () {
    final Map<String, dynamic> scenarios = _truthMap(_truth['scenarios']);
    final Map<String, dynamic> configs = _truthMap(_truth['configs']);
    for (final String name in scenarios.keys) {
      test('replay $name', () {
        final Map<String, dynamic> truth = _truthMap(scenarios[name]);
        final Map<String, Object?> result =
            _replay('scenario', _truthMap(configs[name]));
        expect(
          result['snapshots'],
          equals(_truthList(truth['snapshots'])),
          reason: name,
        );
      });
    }
  });

  group('diffEditorViewModel.ts helpers', () {
    for (final String category in <String>[
      'normalize',
      'normalizeRange',
      'diffState',
      'fromDiffs',
      'unchangedRegion',
      'applyEdits',
    ]) {
      test('$category matches', () {
        final String caseKey =
            category == 'normalizeRange' ? 'normalize' : category;
        final Map<String, Object?> result = _replay(category, <String, dynamic>{
          'cases': _truth['helperCases'][caseKey],
        });
        expect(
          result['results'],
          equals(_truthList(_truth['helperResults'][category])),
          reason: category,
        );
      });
    }
  });
}
