// 1:1 replay of editor/browser/widget/diff_editor/diffEditor.contribution.ts.
// Truth: tool/ts2dart/_batch592_truth.cjs -> batch592_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/browser/widget/diff_editor/diff_editor.contribution.dart'
    show DiffEditorContributionEnvironment, registerDiffEditorContribution;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch592_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('registrations match real TS truth', () {
    final List<Object?> events = <Object?>[];
    registerDiffEditorContribution(DiffEditorContributionEnvironment(
      registerAction2: (String name) => events.add(<Object?>['action', name]),
      appendMenuItem: (String menuId, Map<String, Object?> item) => events.add(
        <Object?>[
          'menu',
          menuId,
          item['id'],
          item['title'],
          item['icon'],
          item['order'],
          item['group'],
        ],
      ),
      registerCommandAlias: (String oldId, String newId) =>
          events.add(<Object?>['alias', oldId, newId]),
    ));
    expect(events, expected['registrations']);
  });
}
