// 1:1 replay of editor/contrib/code_action/browser/codeActionContributions.ts.
// Truth: tool/ts2dart/_batch567_truth.cjs -> batch567_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/code_action/browser/code_action_contributions.dart'
    show CodeActionContributionsEnvironment, registerCodeActionContributions;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch567_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('registrations match real TS truth', () {
    final List<Object?> events = <Object?>[];
    registerCodeActionContributions(CodeActionContributionsEnvironment(
      registerContribution: (String id, int instantiation) =>
          events.add('contrib:$id:$instantiation'),
      registerAction2: (String name) => events.add('action2:$name'),
      registerAction: (String name) => events.add('action:$name'),
      registerCommand: (String name) => events.add('command:$name'),
      registerConfiguration: (Map<String, Object?> config) =>
          events.add('config:${jsonEncode(config)}'),
    ));
    expect(events, expected['registrations']);
  });
}
