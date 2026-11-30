// 1:1 replay of editor/contrib/drop_or_paste_into/browser/copyPasteContribution.ts.
// Truth: tool/ts2dart/_batch609_truth.cjs -> batch609_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/drop_or_paste_into/browser/copy_paste_contribution.dart'
    show
        CopyPasteContributionEnvironment,
        pasteAsCommandId,
        registerCopyPasteContribution;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch609_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Controller {
  _Controller(this.events);
  final List<Object?> events;
  void changePasteType() => events.add('changePasteType');
  void clearWidgets() => events.add('clearWidgets');
  void pasteAs(Object? preference) {
    final Map<String, Object?> p = preference as Map<String, Object?>;
    final Object? value = p['only'] ?? p['providerId'];
    events.add('pasteAs:"${value is Object && value.toString().contains('Instance') ? (value as dynamic).value : value}"');
  }
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('registrations and commands match real TS truth', () {
    final List<Object?> events = <Object?>[];
    final _Controller controller = _Controller(events);
    final List<Object? Function(Object)> commands = <Object? Function(Object)>[];
    final List<Object? Function(Object, Object?)> actions =
        <Object? Function(Object, Object?)>[];
    registerCopyPasteContribution(CopyPasteContributionEnvironment(
      registerContribution: (String id, int type) =>
          events.add(<Object?>['contrib', id, type]),
      registerFeature: (String name) {},
      registerCommand: (String id, int primary, int weight,
          Object? Function(Object) handler) {
        events.add(<Object?>['command', id, primary, weight]);
        commands.add(handler);
      },
      registerAction: (String id, Object? Function(Object, Object?) run) {
        events.add(<Object?>['action', id]);
        actions.add(run);
      },
      getController: (Object editor) => controller,
    ));
    expect(events, expected['registrations']);
    expect(pasteAsCommandId, expected['pasteAsId']);

    events.clear();
    for (final Object? Function(Object) handler in commands) {
      handler(const Object());
    }
    expect(events, expected['commands']);

    events.clear();
    for (final Object? Function(Object, Object?) run in actions) {
      run(const Object(), <String, Object?>{'kind': 'x'});
    }
    expect(events, expected['actions']);
  });
}
