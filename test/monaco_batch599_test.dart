// 1:1 replay of editor/contrib/placeholder_text/browser/placeholderText.contribution.ts.
// Truth: tool/ts2dart/_batch599_truth.cjs -> batch599_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/placeholder_text/browser/placeholder_text.contribution_reexport.dart'
    show
        PlaceholderTextContributionEnvironment,
        registerPlaceholderTextContribution;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch599_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('registrations match real TS truth', () {
    final List<Object?> events = <Object?>[];
    registerPlaceholderTextContribution(PlaceholderTextContributionEnvironment(
      registerContribution: (String id, int type, bool wrapped) =>
          events.add(<Object?>['contribution', id, type, wrapped]),
      registerColor: (String id, Object defaults, String description) =>
          events.add(<Object?>['color', id, defaults, description]),
    ));
    expect(events, expected['registrations']);
  });
}
