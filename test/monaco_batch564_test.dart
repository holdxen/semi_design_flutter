// 1:1 replay of editor/contrib/hover/browser/hoverContribution.ts.
// Truth: tool/ts2dart/_batch564_truth.cjs -> batch564_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart'
    show IDisposable, toDisposable;
import '../lib/src/monaco/editor/contrib/hover/browser/hover_contribution.dart'
    show HoverContributionEnvironment, registerHoverContributions;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch564_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Accessor {
  _Accessor(this.events);
  final List<Object?> events;
  Object? get(Object id) => _ConfigService(events);
}

class _ConfigService {
  _ConfigService(this.events);
  final List<Object?> events;
  void updateValue(String key, Object value) => events.add('update:$key:$value');
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('registrations match real TS truth', () {
    final List<Object?> events = <Object?>[];
    Object? commandHandler;
    final HoverContributionEnvironment env = HoverContributionEnvironment(
      registerContribution: (String id, int instantiation) =>
          events.add('contrib:$id:$instantiation'),
      registerAction: (String name) => events.add('action:$name'),
      registerParticipant: (String name) => events.add('participant:$name'),
      registerCommand: (String id, Object handler) {
        events.add('command:$id');
        commandHandler = handler;
        return toDisposable(() {});
      },
      registerTheming: () => events.add('theming'),
      registerAccessibleView: (String name) =>
          events.add('accessible:$name'),
    );
    registerHoverContributions(env);
    expect(events, expected['registrations']);

    events.clear();
    (commandHandler! as Function)(_Accessor(events));
    expect(events.where((Object? e) => e.toString().startsWith('update')).toList(),
        expected['command']);
  });
}
