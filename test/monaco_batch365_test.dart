import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/diff_provider_factory_service.dart'
    as diff_provider_factory_service;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch365_truth.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

List<Object?> _truthList(Object? value) => (value as List).cast<Object?>();

Map<String, Object?> _replay(String category, Map<String, dynamic> config) =>
    diff_provider_factory_service.replayScenario(category, config);

Future<Map<String, Object?>> _replayAsync(
        String category, Map<String, dynamic> config) =>
    diff_provider_factory_service.replayScenarioAsync(category, config);

void main() {
  group('diffProviderFactoryService.ts meta', () {
    test('exports match transpiled source', () {
      expect(
        _replay('meta', const <String, dynamic>{})['exports'],
        equals(_truthList(_truth['exports'])),
      );
    });
  });

  group('diffProviderFactoryService.ts scenarios', () {
    final Map<String, dynamic> scenarios = _truthMap(_truth['scenarios']);
    final Map<String, dynamic> configs = _truthMap(_truth['configs']);
    for (final String name in scenarios.keys) {
      test('replay $name', () async {
        final Map<String, dynamic> truth = _truthMap(scenarios[name]);
        final Map<String, Object?> result =
            await _replayAsync('scenario', _truthMap(configs[name]));
        expect(
          result['snapshots'],
          equals(_truthList(truth['snapshots'])),
          reason: name,
        );
      });
    }
  });
}
