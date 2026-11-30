// 1:1 replay of editor/standalone/browser/reference_search/standaloneReferenceSearch.ts.
// Truth: tool/ts2dart/_batch580_truth.cjs -> batch580_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/standalone/browser/reference_search/standalone_reference_search.dart'
    show
        StandaloneReferenceSearchEnvironment,
        StandaloneReferencesController,
        registerStandaloneReferenceSearch;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch580_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('registration and constructor match real TS truth', () {
    final List<Object?> events = <Object?>[];
    registerStandaloneReferenceSearch(StandaloneReferenceSearchEnvironment(
      registerContribution: (String id, int instantiation, Object ctor) =>
          events.add(<Object?>['register', id, instantiation, 'StandaloneReferencesController']),
    ));
    expect(events, expected['registration']);

    events.clear();
    StandaloneReferencesController(
        'editor', 'cks', 'ces', 'notify', 'inst', 'storage', 'config');
    expect(events, isEmpty);
  });
}
