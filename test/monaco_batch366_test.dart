import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/embedded_diff_editor_widget.dart'
    as embedded_diff_editor_widget;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch366_truth.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

List<Object?> _truthList(Object? value) => (value as List).cast<Object?>();

Map<String, Object?> _replay(String category, Map<String, dynamic> config) =>
    embedded_diff_editor_widget.replayScenario(category, config);

void main() {
  group('embeddedDiffEditorWidget.ts meta', () {
    test('exports match transpiled source', () {
      expect(
        _replay('meta', const <String, dynamic>{})['exports'],
        equals(_truthList(_truth['exports'])),
      );
    });
  });

  group('embeddedDiffEditorWidget.ts scenarios', () {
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
}
