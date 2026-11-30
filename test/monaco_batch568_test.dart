// 1:1 replay of editor/contrib/inline_completions/browser/inlineCompletions.contribution.ts.
// Truth: tool/ts2dart/_batch568_truth.cjs -> batch568_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/inline_completions/browser/inline_completions.contribution.dart'
    show
        InlineCompletionsContributionEnvironment,
        registerInlineCompletionsContributions;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch568_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('registrations match real TS truth', () {
    final List<Object?> events = <Object?>[];
    registerInlineCompletionsContributions(
        InlineCompletionsContributionEnvironment(
      registerContribution: (String id, int instantiation) =>
          events.add('contrib:$id:$instantiation'),
      registerAction: (String name) => events.add('action:$name'),
      registerAction2: (String name) => events.add('action2:$name'),
      registerParticipant: (String name) => events.add('participant:$name'),
      registerAccessibleView: (String name) => events.add('accessible:$name'),
    ));
    expect(events, expected['registrations']);
  });
}
