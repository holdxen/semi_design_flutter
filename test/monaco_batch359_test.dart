import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/components/diff_editor_view_zones/render_lines.dart'
    as render_lines;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch359_truth.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

List<Object?> _truthList(Object? value) => (value as List).cast<Object?>();

void main() {
  group('renderLines.ts meta', () {
    test('exports match transpiled source', () {
      final Map<String, Object?> result =
          render_lines.replayScenario('meta', const <String, dynamic>{});
      expect(result['exports'], equals(_truthList(_truth['exports'])));
    });
  });

  group('renderLines.ts scenarios', () {
    final Map<String, dynamic> scenarios = _truthMap(_truth['scenarios']);
    final Map<String, dynamic> configs = _truthMap(_truth['configs']);
    for (final String name in scenarios.keys) {
      test('replay $name', () {
        final Map<String, dynamic> truth = _truthMap(scenarios[name]);
        final Map<String, Object?> result = render_lines.replayScenario(
          'scenario',
          _truthMap(configs[name]),
        );
        expect(result['snapshots'], equals(_truthList(truth['snapshots'])),
            reason: name);
      });
    }
  });
}
