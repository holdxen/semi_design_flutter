// 1:1 replay of editor/browser/services/contribution.ts.
// Truth: tool/ts2dart/_batch595_truth.cjs -> batch595_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/browser/services/contribution.dart'
    show EditorServicesContributionEnvironment, registerEditorServicesContribution;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch595_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('registrations match real TS truth', () {
    final List<Object?> events = <Object?>[];
    registerEditorServicesContribution(EditorServicesContributionEnvironment(
      registerSingleton: (String id, String ctor, int type) =>
          events.add(<Object?>['singleton', id, ctor, type]),
      registerContribution: (String id, String ctor, int type) =>
          events.add(<Object?>['contribution', id, ctor, type]),
    ));
    expect(events, expected['registrations']);
  });
}
