import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/diff_editor.contribution.dart'
    as diff_editor_contribution;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch361_truth.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

List<Object?> _truthList(Object? value) => (value as List).cast<Object?>();

List<Object?> _replay() => _truthList(
      diff_editor_contribution.replayScenario(
            'contribution',
            const <String, dynamic>{},
          )['events'],
    );

List<Object?> _ofKind(String kind) => _replay()
    .where((Object? event) => _truthMap(event)['kind'] == kind)
    .toList();

void main() {
  group('diffEditor.contribution.ts meta', () {
    test('exports match transpiled source', () {
      final Map<String, Object?> result =
          diff_editor_contribution.replayScenario('meta', const <String, dynamic>{});
      expect(result['exports'], equals(_truthList(_truth['exports'])));
    });
  });

  group('diffEditor.contribution.ts registrations', () {
    final Map<String, dynamic> scenario =
        _truthMap(_truthMap(_truth['scenarios'])['contribution']);

    test('all registrations match in source order', () {
      expect(_replay(), equals(_truthList(scenario['events'])));
    });

    test('registered actions match', () {
      expect(_ofKind('action'), equals(_truthList(scenario['events'])
          .where((Object? event) => _truthMap(event)['kind'] == 'action')
          .toList()));
    });

    test('menu items match in order', () {
      expect(_ofKind('menu'), equals(_truthList(scenario['events'])
          .where((Object? event) => _truthMap(event)['kind'] == 'menu')
          .toList()));
    });

    test('command aliases match', () {
      expect(_ofKind('alias'), equals(_truthList(scenario['events'])
          .where((Object? event) => _truthMap(event)['kind'] == 'alias')
          .toList()));
    });

    test('side-effect import matches', () {
      expect(_ofKind('sideEffect'), equals(_truthList(scenario['events'])
          .where((Object? event) => _truthMap(event)['kind'] == 'sideEffect')
          .toList()));
    });
  });
}
