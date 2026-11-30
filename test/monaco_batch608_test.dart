// 1:1 replay of editor/contrib/inlay_hints/browser/inlayHintsContribution.ts.
// Truth: tool/ts2dart/_batch608_truth.cjs -> batch608_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/inlay_hints/browser/inlay_hints_contribution.dart'
    show InlayHintsContributionEnvironment, registerInlayHintsContribution;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch608_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('registrations match real TS truth', () {
    final List<Object?> events = <Object?>[];
    registerInlayHintsContribution(InlayHintsContributionEnvironment(
      registerContribution: (String id, String ctor, int type) =>
          events.add(<Object?>['contribution', id, ctor, type]),
      registerParticipant: (String name) =>
          events.add(<Object?>['participant', name]),
    ));
    expect(events, expected['registrations']);
  });
}
