import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/delegating_editor_impl.dart'
    as delegating_editor_impl;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch360_truth.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

List<Object?> _truthList(Object? value) => (value as List).cast<Object?>();

void main() {
  group('delegatingEditorImpl.ts meta', () {
    test('exports match transpiled source', () {
      final Map<String, Object?> result =
          delegating_editor_impl.replayScenario('meta', const <String, dynamic>{});
      expect(result['exports'], equals(_truthList(_truth['exports'])));
    });
  });

  group('delegatingEditorImpl.ts scenarios', () {
    final Map<String, dynamic> scenarios = _truthMap(_truth['scenarios']);
    final Map<String, dynamic> configs = _truthMap(_truth['configs']);
    for (final String name in scenarios.keys) {
      test('replay $name', () {
        final Map<String, dynamic> truth = _truthMap(scenarios[name]);
        final Map<String, Object?> result = delegating_editor_impl
            .replayScenario('scenario', _truthMap(configs[name]));
        expect(result['snapshots'], equals(_truthList(truth['snapshots'])),
            reason: name);
      });
    }
  });
}
